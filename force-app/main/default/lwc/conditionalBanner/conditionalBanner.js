import { LightningElement, api } from 'lwc';

/**
 * Maps each style variant to its SLDS theme class, default icon, icon
 * container class, and the contrast variants used for foreground elements.
 * Colored (dark) themes need inverse icons/buttons; the light warning theme
 * keeps the default dark foreground.
 */
const VARIANTS = {
    info: {
        theme: 'slds-theme_info',
        icon: 'utility:info',
        iconClass: 'slds-icon-utility-info',
        inverse: true
    },
    warning: {
        theme: 'slds-theme_warning',
        icon: 'utility:warning',
        iconClass: 'slds-icon-utility-warning',
        inverse: false
    },
    error: {
        theme: 'slds-theme_error',
        icon: 'utility:error',
        iconClass: 'slds-icon-utility-error',
        inverse: true
    },
    success: {
        theme: 'slds-theme_success',
        icon: 'utility:success',
        iconClass: 'slds-icon-utility-success',
        inverse: true
    }
};

/**
 * Reusable, admin-configurable banner for Lightning record pages.
 *
 * The component only renders the banner — WHEN it appears is controlled
 * declaratively through Lightning App Builder "Set Component Visibility"
 * filters, which keeps a single component reusable across every object and
 * condition (e.g. show only when Lead Status = Closed).
 */
export default class ConditionalBanner extends LightningElement {
    /** Main banner text. */
    @api message;
    /** Optional bold lead-in shown before the message. */
    @api bannerTitle;
    /** Style: info | warning | error | success. */
    @api variant = 'info';
    /** Optional SLDS utility icon override, e.g. "utility:warning". */
    @api iconName;
    /** When true, renders a close button that hides the banner for the view. */
    @api dismissible = false;
    /** Text alignment within the banner: left | center | right. */
    @api textAlign = 'left';

    dismissed = false;

    get safeAlign() {
        const align = (this.textAlign || 'left').toLowerCase();
        return ['left', 'center', 'right'].includes(align) ? align : 'left';
    }

    get contentClass() {
        // Icon + text share one flex group so they align together.
        return `banner-content banner-align_${this.safeAlign}`;
    }

    get config() {
        const key = (this.variant || 'info').toLowerCase();
        return VARIANTS[key] || VARIANTS.info;
    }

    get showBanner() {
        return !this.dismissed && !!this.message;
    }

    get themeClass() {
        return `slds-scoped-notification banner ${this.config.theme}`;
    }

    get iconContainerClass() {
        return `slds-icon_container ${this.config.iconClass}`;
    }

    get resolvedIcon() {
        return this.iconName || this.config.icon;
    }

    get iconVariant() {
        // lightning-icon "inverse" renders white for dark backgrounds; empty
        // string keeps the default dark icon for the light warning theme.
        return this.config.inverse ? 'inverse' : '';
    }

    get closeButtonVariant() {
        return this.config.inverse ? 'bare-inverse' : 'bare';
    }

    handleDismiss() {
        this.dismissed = true;
    }
}
